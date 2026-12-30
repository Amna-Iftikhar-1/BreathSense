import pandas as pd

df = pd.read_csv('hardware_data.csv')
blank = df[df['person_id'].astype(str) == 'BLANK']
cols = ['r_alc', 'r_ace', 'r_co']
limit = (blank[cols].mean() + 3 * blank[cols].std()).round(4)
print("Tests used:", len(blank))
print(limit.to_dict())